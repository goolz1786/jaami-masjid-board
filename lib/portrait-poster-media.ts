type Size = { width: number; height: number };

export const PORTRAIT_POSTER_LONG_EDGE = 1920;
export const PORTRAIT_POSTER_MAX_PIXELS = 16_000_000;
export const PORTRAIT_POSTER_MAX_BYTES = 20 * 1024 * 1024;

function jpegExifSwapsAxes(view: DataView, start: number, end: number) {
  if (start + 8 > end) return false;
  const order = view.getUint16(start);
  const little = order === 0x4949;
  if ((!little && order !== 0x4d4d) || view.getUint16(start + 2, little) !== 42)
    return false;

  const directory = start + view.getUint32(start + 4, little);
  if (directory + 2 > end) return false;
  const count = view.getUint16(directory, little);
  for (let index = 0; index < count; index++) {
    const entry = directory + 2 + index * 12;
    if (entry + 12 > end) break;
    if (view.getUint16(entry, little) !== 0x0112) continue;
    const orientation = view.getUint16(entry + 8, little);
    return orientation >= 5 && orientation <= 8;
  }
  return false;
}

export function portraitPosterRenderSize({ width, height }: Size): Size | null {
  if (
    !Number.isSafeInteger(width) ||
    !Number.isSafeInteger(height) ||
    width < 1 ||
    height < 1 ||
    Math.max(width, height) > 8192 ||
    width * height > PORTRAIT_POSTER_MAX_PIXELS
  )
    return null;
  const scale = Math.min(
    1,
    PORTRAIT_POSTER_LONG_EDGE / Math.max(width, height),
  );
  return {
    width: Math.max(1, Math.round(width * scale)),
    height: Math.max(1, Math.round(height * scale)),
  };
}

export function getPortraitImageDimensions(bytes: Uint8Array): Size | null {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const textAt = (offset: number, text: string) =>
    Array.from(text).every(
      (char, i) => bytes[offset + i] === char.charCodeAt(0),
    );

  if (
    bytes.length >= 24 &&
    view.getUint32(0) === 0x89504e47 &&
    view.getUint32(4) === 0x0d0a1a0a &&
    textAt(12, 'IHDR')
  ) {
    return { width: view.getUint32(16), height: view.getUint32(20) };
  }

  if (bytes[0] === 0xff && bytes[1] === 0xd8) {
    let offset = 2;
    let swap = false;
    while (offset + 4 <= bytes.length && bytes[offset++] === 0xff) {
      while (bytes[offset] === 0xff) offset++;
      if (offset + 3 > bytes.length) break;
      const marker = bytes[offset++];
      if (marker === 0xda || marker === 0xd9) break;
      const length = view.getUint16(offset);
      if (length < 2 || offset + length > bytes.length) break;
      if (marker === 0xe1 && length >= 16 && textAt(offset + 2, 'Exif\0\0')) {
        swap = jpegExifSwapsAxes(view, offset + 8, offset + length);
      }
      if (
        marker >= 0xc0 &&
        marker <= 0xcf &&
        ![0xc4, 0xc8, 0xcc].includes(marker) &&
        length >= 8
      ) {
        const width = view.getUint16(offset + 5);
        const height = view.getUint16(offset + 3);
        return swap ? { width: height, height: width } : { width, height };
      }
      offset += length;
    }
  }

  if (textAt(0, 'RIFF') && textAt(8, 'WEBP')) {
    if (bytes.length >= 30 && textAt(12, 'VP8X')) {
      const value = (offset: number) =>
        1 +
        bytes[offset] +
        (bytes[offset + 1] << 8) +
        (bytes[offset + 2] << 16);
      return { width: value(24), height: value(27) };
    }
    if (bytes.length >= 25 && textAt(12, 'VP8L') && bytes[20] === 0x2f) {
      const packed = view.getUint32(21, true);
      return {
        width: 1 + (packed & 0x3fff),
        height: 1 + ((packed >>> 14) & 0x3fff),
      };
    }
    if (
      bytes.length >= 30 &&
      textAt(12, 'VP8 ') &&
      bytes[23] === 0x9d &&
      bytes[24] === 1 &&
      bytes[25] === 0x2a
    ) {
      return {
        width: view.getUint16(26, true) & 0x3fff,
        height: view.getUint16(28, true) & 0x3fff,
      };
    }
  }
  return null;
}
